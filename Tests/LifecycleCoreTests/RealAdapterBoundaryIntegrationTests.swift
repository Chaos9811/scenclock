// Gate 5：框架中性 EventKit/WeatherKit client -> 真实 Provider 外壳 -> PlanRefreshCoordinator。
// 系统框架本身仅在 iOS 26 SDK/Simulator/真机验证，不在此伪造。

@testable import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
@testable import WeatherCore
import XCTest

private actor LifecycleEventKitClient: EventKitCalendarClient {
    let events: [NormalizedCalendarEvent]
    nonisolated let changes: AsyncStream<CalendarChangeEvent> = AsyncStream { $0.finish() }

    init(events: [NormalizedCalendarEvent]) { self.events = events }
    func authorizationStatus() async -> CalendarAuthorizationStatus { .fullAccess }
    func requestFullAccess() async throws -> CalendarAuthorizationStatus { .fullAccess }
    func visibleSources() async throws -> [CalendarSource] { [] }
    func normalizedEvents(from start: Date, to end: Date) async throws -> [NormalizedCalendarEvent] { events }
}

private actor LifecycleWeatherKitClient: WeatherKitClient {
    let records: [WeatherKitHourRecord]
    init(records: [WeatherKitHourRecord]) { self.records = records }

    func hourlyRecords(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> [WeatherKitHourRecord] {
        records
    }
}

final class RealAdapterBoundaryIntegrationTests: XCTestCase {
    func test_frameworkNeutralAdapterBoundariesDrivePlanAndWeatherWithoutAlarmMutation() async throws {
        let commitment = DomainFixtures.makeCommitment()
        let calendarClient = LifecycleEventKitClient(events: [
            NormalizedCalendarEvent(
                providerID: "eventkit",
                calendarID: commitment.calendarSourceID!.rawValue,
                eventID: "gate5-event",
                occurrenceStart: commitment.startsAt,
                title: commitment.title,
                endsAt: commitment.endsAt,
                timeZoneIdentifier: commitment.timeZoneIdentifier,
                location: commitment.location,
                hasMeetingLink: commitment.hasMeetingLink,
                acceptance: .accepted
            ),
        ])
        let calendarProvider = EventKitCalendarProvider(client: calendarClient)
        let weatherClient = LifecycleWeatherKitClient(records: [
            WeatherKitHourRecord(
                startsAt: DomainFixtures.latestActionAt,
                rawConditionCode: "rain",
                precipitationChance: 0.9,
                apparentTemperatureCelsius: 18,
                uvIndex: 2,
                windSpeedKilometersPerHour: 8
            ),
        ])
        let weatherProvider = WeatherKitProvider(
            client: weatherClient,
            clock: FixedClock(LifecycleTestEnvironment.now)
        )
        let backing = InMemorySettingsBacking()
        let weatherLocations = WeatherLocationStore(backing: backing)
        try await weatherLocations.save(LifecycleTestEnvironment.beijingPreference)

        let coordinator = PlanRefreshCoordinator(dependencies: PlanRefreshDependencies(
            clock: FixedClock(LifecycleTestEnvironment.now),
            calendarProvider: calendarProvider,
            weatherProvider: weatherProvider,
            templates: MorningTemplateStore(backing: backing),
            selections: CalendarSelectionStore(backing: backing),
            weatherLocations: weatherLocations,
            manualDays: ManualImportantDayStore(backing: backing),
            planCache: PlanCacheStore(backing: backing),
            weatherCache: WeatherCache()
        ))

        let state = await coordinator.refresh(trigger: .appLaunch)
        guard case .suggested = state.outcome else {
            return XCTFail("真实 Provider 外壳应驱动既有计划管线，实际：\(state.outcome)")
        }
        XCTAssertEqual(state.weather?.advice?.kind, .precipitation)
        XCTAssertEqual(state.weather?.advice?.actionText, "出门记得带伞")
        XCTAssertFalse(state.isStale)
        // PlanRefreshCoordinator 的依赖图中没有 AlarmPlanCommanding；Adapter 失败或刷新均不能取消闹钟。
    }
}
