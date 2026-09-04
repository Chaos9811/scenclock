#if os(iOS)
@testable import ScenClock
import AlarmCore
import CoreDomain
import Foundation
import LifecycleCore
import WakeFeature
import XCTest

private actor AppIntegrationCalendarProvider: CalendarProviding {
    private var status: CalendarAuthorizationStatus
    private let requestedStatus: CalendarAuthorizationStatus
    private let requestError: AppError?
    private(set) var requestCount = 0

    nonisolated let changes: AsyncStream<CalendarChangeEvent>
    private nonisolated let continuation: AsyncStream<CalendarChangeEvent>.Continuation

    init(
        status: CalendarAuthorizationStatus,
        requestedStatus: CalendarAuthorizationStatus = .fullAccess,
        requestError: AppError? = nil
    ) {
        self.status = status
        self.requestedStatus = requestedStatus
        self.requestError = requestError
        let pair = AsyncStream.makeStream(of: CalendarChangeEvent.self)
        changes = pair.stream
        continuation = pair.continuation
    }

    func authorizationStatus() async -> CalendarAuthorizationStatus { status }

    func requestAuthorization() async throws -> CalendarAuthorizationStatus {
        requestCount += 1
        status = requestedStatus
        if let requestError { throw requestError }
        return status
    }

    func visibleSources() async throws -> [CalendarSource] { [] }

    func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment] { [] }

    func emit(_ event: CalendarChangeEvent) {
        continuation.yield(event)
    }
}

private actor AppIntegrationProbe {
    private(set) var trace: [String] = []
    private(set) var locationAuthorizationCount = 0
    private(set) var savedWeatherPreferences: [WeatherLocationPreference] = []
    var locationAuthorizationError: AppError?

    func append(_ value: String) { trace.append(value) }

    func requestLocationAuthorization() throws {
        locationAuthorizationCount += 1
        if let locationAuthorizationError { throw locationAuthorizationError }
    }

    func save(_ preference: WeatherLocationPreference) {
        savedWeatherPreferences.append(preference)
    }
}

@MainActor
final class AppContainerIntegrationTests: XCTestCase {
    private func makeDependencies(
        calendar: AppIntegrationCalendarProvider,
        probe: AppIntegrationProbe,
        observeCalendarChanges: Bool = false,
        reconciliation: AlarmReconciliationReport = AlarmReconciliationReport(
            localAlarmIDsMissingFromSystem: [],
            systemAlarmIDsMissingLocally: [],
            unresolvedRecoveryRecords: []
        )
    ) -> AppContainerDependencies {
        AppContainerDependencies(
            calendarProvider: calendar,
            refreshPlan: { trigger in
                await probe.append("refresh:\(trigger.rawValue)")
            },
            startObservingCalendarChanges: {
                await probe.append("observe")
                guard observeCalendarChanges else { return }
                Task {
                    for await _ in calendar.changes {
                        await probe.append("refresh:calendarChange")
                    }
                }
            },
            reconcileAlarms: {
                await probe.append("reconcile")
                return reconciliation
            },
            drainAlarmStopInbox: { reconciliation in
                await probe.append("drainStopInbox")
                return AlarmStopDrainReport(
                    reconciliationWasConsistent: reconciliation.isConsistent,
                    attemptedEventIDs: [],
                    processedEventIDs: [],
                    retryPendingEventIDs: [],
                    needsAttentionEventIDs: [],
                    inboxPersistenceFailed: false
                )
            },
            requestCurrentLocationAuthorization: {
                try await probe.requestLocationAuthorization()
            },
            saveWeatherLocationPreference: { preference in
                await probe.save(preference)
            }
        )
    }

    func testColdLaunchAndForegroundReconcileBeforeRefreshWithoutPermissionRequests() async {
        let calendar = AppIntegrationCalendarProvider(status: .notDetermined)
        let probe = AppIntegrationProbe()
        let subject = AppContainer(dependencies: makeDependencies(calendar: calendar, probe: probe))

        await subject.handle(.launch)
        await subject.handle(.foregroundReturn)

        let trace = await probe.trace
        let calendarRequests = await calendar.requestCount
        let locationRequests = await probe.locationAuthorizationCount
        XCTAssertEqual(
            trace,
            [
                "reconcile", "drainStopInbox", "refresh:appLaunch", "observe",
                "reconcile", "drainStopInbox", "refresh:foregroundReturn",
            ]
        )
        XCTAssertEqual(calendarRequests, 0)
        XCTAssertEqual(locationRequests, 0)
        XCTAssertEqual(subject.calendarAuthorizationStatus, .notDetermined)
    }

    func testInconsistentReconciliationStillDrainsThenReportsFailureAndRefreshesPlan() async {
        let calendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let probe = AppIntegrationProbe()
        let mismatch = AlarmReconciliationReport(
            localAlarmIDsMissingFromSystem: [MainAlarmID(rawValue: "missing-system-alarm")!],
            systemAlarmIDsMissingLocally: [],
            unresolvedRecoveryRecords: []
        )
        let subject = AppContainer(dependencies: makeDependencies(
            calendar: calendar,
            probe: probe,
            reconciliation: mismatch
        ))

        await subject.handle(.launch)

        let trace = await probe.trace
        XCTAssertEqual(trace, ["reconcile", "drainStopInbox", "refresh:appLaunch", "observe"])
        XCTAssertEqual(
            subject.integrationState,
            .completed(reconcileSucceeded: false, planRefreshAvailable: true)
        )
    }

    func testExplicitCalendarAuthorizationCoversAllowedAndDenied() async {
        let allowedCalendar = AppIntegrationCalendarProvider(
            status: .notDetermined,
            requestedStatus: .fullAccess
        )
        let allowedProbe = AppIntegrationProbe()
        let allowed = AppContainer(
            dependencies: makeDependencies(calendar: allowedCalendar, probe: allowedProbe)
        )

        await allowed.requestCalendarAuthorization()

        XCTAssertEqual(allowed.calendarPermissionAction, .granted)
        XCTAssertEqual(allowed.calendarAuthorizationStatus, .fullAccess)
        let allowedRequestCount = await allowedCalendar.requestCount
        let allowedTrace = await allowedProbe.trace
        XCTAssertEqual(allowedRequestCount, 1)
        XCTAssertEqual(allowedTrace, ["refresh:preferencesChanged"])

        let deniedCalendar = AppIntegrationCalendarProvider(
            status: .notDetermined,
            requestedStatus: .denied,
            requestError: .calendarAccessDenied
        )
        let deniedProbe = AppIntegrationProbe()
        let denied = AppContainer(
            dependencies: makeDependencies(calendar: deniedCalendar, probe: deniedProbe)
        )

        await denied.requestCalendarAuthorization()

        XCTAssertEqual(denied.calendarPermissionAction, .denied)
        XCTAssertEqual(denied.calendarAuthorizationStatus, .denied)
        let deniedRequestCount = await deniedCalendar.requestCount
        let deniedTrace = await deniedProbe.trace
        XCTAssertEqual(deniedRequestCount, 1)
        XCTAssertEqual(deniedTrace, [])
    }

    func testFixedCityPersistsWithoutRequestingLocationAuthorization() async throws {
        let calendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let probe = AppIntegrationProbe()
        let subject = AppContainer(dependencies: makeDependencies(calendar: calendar, probe: probe))
        let city = WeatherLocationPreference.FixedCity(
            name: "上海",
            timeZoneIdentifier: "Asia/Shanghai"
        )

        try await subject.selectFixedCity(city)

        let saved = await probe.savedWeatherPreferences
        let requests = await probe.locationAuthorizationCount
        let trace = await probe.trace
        XCTAssertEqual(saved, [.fixedCity(city)])
        XCTAssertEqual(requests, 0)
        XCTAssertEqual(trace, ["refresh:preferencesChanged"])
        XCTAssertEqual(subject.locationPermissionAction, .idle)
    }

    func testExplicitCurrentLocationSelectionCoversAllowedAndDenied() async {
        let allowedCalendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let allowedProbe = AppIntegrationProbe()
        let allowed = AppContainer(
            dependencies: makeDependencies(calendar: allowedCalendar, probe: allowedProbe)
        )

        await allowed.selectCurrentLocationAndRequestAuthorization()

        let allowedSaved = await allowedProbe.savedWeatherPreferences
        let allowedRequestCount = await allowedProbe.locationAuthorizationCount
        let allowedTrace = await allowedProbe.trace
        XCTAssertEqual(allowedSaved, [.currentLocationOnDemand])
        XCTAssertEqual(allowedRequestCount, 1)
        XCTAssertEqual(allowedTrace, ["refresh:preferencesChanged"])
        XCTAssertEqual(allowed.locationPermissionAction, .granted)

        let deniedCalendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let deniedProbe = AppIntegrationProbe()
        await deniedProbe.setLocationAuthorizationError(.locationDenied)
        let denied = AppContainer(
            dependencies: makeDependencies(calendar: deniedCalendar, probe: deniedProbe)
        )

        await denied.selectCurrentLocationAndRequestAuthorization()

        let deniedSaved = await deniedProbe.savedWeatherPreferences
        let deniedRequestCount = await deniedProbe.locationAuthorizationCount
        let deniedTrace = await deniedProbe.trace
        XCTAssertEqual(deniedSaved, [.currentLocationOnDemand])
        XCTAssertEqual(deniedRequestCount, 1)
        XCTAssertEqual(deniedTrace, [])
        XCTAssertEqual(denied.locationPermissionAction, .denied)
    }

    func testUserInitiatedAndPreferencesChangedRefreshExactlyOnceWithoutReconcile() async {
        let calendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let probe = AppIntegrationProbe()
        let subject = AppContainer(dependencies: makeDependencies(calendar: calendar, probe: probe))

        await subject.refreshPlan(trigger: .userInitiated)
        await subject.refreshPlan(trigger: .preferencesChanged)

        let trace = await probe.trace
        XCTAssertEqual(trace, ["refresh:userInitiated", "refresh:preferencesChanged"])
        XCTAssertEqual(trace.filter { $0 == "reconcile" }.count, 0)
        XCTAssertFalse(trace.contains { $0.hasPrefix("alarm:") })
    }

    func testEveryCoreDomainRefreshTriggerMapsToLifecycleCoordinator() {
        let mapped: [(CoreDomain.PlanRefreshTrigger, LifecycleCore.PlanRefreshTrigger)] = [
            (.onboardingCompleted, .onboardingCompleted),
            (.appLaunch, .appLaunch),
            (.foregroundReturn, .didBecomeActive),
            (.userInitiated, .userInitiated),
            (.calendarChanged, .calendarChanged(.storeDidChange)),
            (.preferencesChanged, .settingsChanged),
        ]

        XCTAssertEqual(mapped.map(\.0), Array(CoreDomain.PlanRefreshTrigger.allCases))
        for (source, expected) in mapped {
            XCTAssertEqual(AppContainerDependencies.lifecycleTrigger(for: source), expected)
        }
    }

    func testCalendarChangeObservationStartsOnceAndDoesNotReconcileAlarmAgain() async throws {
        let calendar = AppIntegrationCalendarProvider(status: .fullAccess)
        let probe = AppIntegrationProbe()
        let subject = AppContainer(
            dependencies: makeDependencies(
                calendar: calendar,
                probe: probe,
                observeCalendarChanges: true
            )
        )

        await subject.handle(.launch)
        await subject.handle(.launch)
        await calendar.emit(.storeDidChange)

        for _ in 0..<50 {
            if await probe.trace.contains("refresh:calendarChange") { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        let trace = await probe.trace
        XCTAssertEqual(trace.filter { $0 == "observe" }.count, 1)
        XCTAssertEqual(trace.filter { $0 == "reconcile" }.count, 2)
        XCTAssertEqual(trace.filter { $0 == "drainStopInbox" }.count, 2)
        XCTAssertEqual(trace.filter { $0 == "refresh:calendarChange" }.count, 1)
        XCTAssertFalse(trace.contains { $0.hasPrefix("alarm:") })
    }
}

private extension AppIntegrationProbe {
    func setLocationAuthorizationError(_ error: AppError?) {
        locationAuthorizationError = error
    }
}
#endif
