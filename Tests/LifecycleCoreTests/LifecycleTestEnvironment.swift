// Tests/LifecycleCoreTests/LifecycleTestEnvironment.swift
// A6 测试装配：确定性时钟 + Fake Provider + 内存持久化 + 协调器。
// 全部合成数据；时间显式注入，绝不使用 Date.now。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import WeatherCore

enum LifecycleTestEnvironment {
    /// now = 2026-08-17 21:00（Asia/Shanghai）；黄金事件 = 明天 09:00 办公室周会。
    static let now = DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
    static let fixtureSourceID = CalendarSourceID(rawValue: "fixture-source-icloud")!

    struct Environment {
        let clock: FixedClock
        let calendarProvider: FakeCalendarProvider
        let weatherProvider: FakeWeatherProvider
        let backing: InMemorySettingsBacking
        let templates: MorningTemplateStore
        let selections: CalendarSelectionStore
        let weatherLocations: WeatherLocationStore
        let manualDays: ManualImportantDayStore
        let planCache: PlanCacheStore
        let weatherCache: WeatherCache
        let coordinator: PlanRefreshCoordinator
    }

    /// 默认：日历 fullAccess + 黄金候选；天气无位置偏好（隐藏天气区）。
    static func make(
        weatherMode: FakeWeatherProvider.Mode = .failure(.weatherUnavailable),
        advancePolicy: AutoAdvancePolicy = AutoAdvancePolicy()
    ) async -> Environment {
        let clock = FixedClock(now)
        let backing = InMemorySettingsBacking()
        let templates = MorningTemplateStore(backing: backing)
        let selections = CalendarSelectionStore(backing: backing)
        let weatherLocations = WeatherLocationStore(backing: backing)
        let manualDays = ManualImportantDayStore(backing: backing)
        let planCache = PlanCacheStore(backing: backing)
        let weatherCache = WeatherCache()

        let calendarProvider = FakeCalendarProvider()
        await calendarProvider.setAuthorization(.fullAccess)
        await calendarProvider.setSources([
            CalendarSource(id: fixtureSourceID, displayName: "本机日历"),
        ])
        await calendarProvider.setCandidates([DomainFixtures.makeCommitment()])

        let weatherProvider = FakeWeatherProvider(mode: weatherMode)

        let coordinator = PlanRefreshCoordinator(dependencies: PlanRefreshDependencies(
            clock: clock,
            calendarProvider: calendarProvider,
            weatherProvider: weatherProvider,
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache,
            weatherCache: weatherCache,
            advancePolicy: advancePolicy
        ))

        return Environment(
            clock: clock,
            calendarProvider: calendarProvider,
            weatherProvider: weatherProvider,
            backing: backing,
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache,
            weatherCache: weatherCache,
            coordinator: coordinator
        )
    }

    /// 以给定开始时刻构造系统候选（模拟日程移动；稳定键随 occurrenceStart 变化）。
    static func shiftedCommitment(startsAt: Date, title: String = "办公室周会") -> Commitment {
        Commitment(
            id: CommitmentStableKey.systemEventID(
                providerID: "fixture-provider",
                calendarID: "fixture-calendar",
                eventID: "fixture-event-office-weekly",
                occurrenceStart: startsAt
            ),
            sourceKind: .systemCalendar,
            calendarSourceID: fixtureSourceID,
            title: title,
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(3600),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: "办公室",
            hasMeetingLink: false,
            acceptance: .accepted,
            isAllDay: false,
            isCancelled: false,
            userMarkedImportant: false
        )
    }

    /// 同一事件移动（保持 EventID 不变）：变更策略“日程提前/延后”场景。
    static func movedCommitment(startsAt: Date) -> Commitment {
        Commitment(
            id: EventID(rawValue: "fixture-event-office-weekly")!,
            sourceKind: .systemCalendar,
            calendarSourceID: fixtureSourceID,
            title: "办公室周会",
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(3600),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: "办公室",
            hasMeetingLink: false,
            acceptance: .accepted,
            isAllDay: false,
            isCancelled: false,
            userMarkedImportant: false
        )
    }

    /// 黄金路径的天气快照：latestActionAt 附近降雨（出门窗口内）。
    static func rainySnapshot() -> WeatherSnapshot {
        WeatherSnapshot(
            fetchedAt: now,
            hourlySamples: [
                HourWeatherSample(
                    startsAt: DomainFixtures.latestActionAt,
                    conditionCode: "rain",
                    precipitationChance: 0.8
                ),
            ]
        )
    }

    static let beijingPreference = WeatherLocationPreference.fixedCity(
        .init(name: "北京", timeZoneIdentifier: "Asia/Shanghai")
    )
}
