// Tests/WeatherCoreTests/WeatherFixtures.swift
// A3 测试夹具：确定性时间锚点（显式 Date，不依赖 Date.now / 本地时区）。

import CoreDomain
import Foundation

enum WeatherFixtures {
    /// 固定锚点：2026-08-17 00:00:00 UTC 之后的一个稳定时刻。
    static let now = Date(timeIntervalSince1970: 1_787_000_000)

    /// 构造出门型计划：latestActionAt 为建议窗口中心（±60 分钟）。
    static func makeInPersonPlan(latestActionAt: Date = now.addingTimeInterval(10 * 3600)) -> MorningPlan {
        makePlan(format: .inPerson, latestActionAt: latestActionAt, wakeAt: latestActionAt.addingTimeInterval(-60 * 60))
    }

    /// 构造线上计划：wakeAt 为建议窗口中心（±90 分钟）。
    static func makeOnlinePlan(wakeAt: Date = now.addingTimeInterval(10 * 3600)) -> MorningPlan {
        makePlan(format: .online, latestActionAt: wakeAt.addingTimeInterval(30 * 60), wakeAt: wakeAt)
    }

    private static func makePlan(format: CommitmentFormat, latestActionAt: Date, wakeAt: Date) -> MorningPlan {
        let breakdown: PlanBreakdown
        switch format {
        case .inPerson:
            breakdown = PlanBreakdown(
                format: .inPerson,
                preparation: Minutes(50)!,
                travel: Minutes(40)!,
                arrivalBuffer: Minutes(10)!,
                wakeBuffer: Minutes(10)!
            )
        case .online:
            breakdown = PlanBreakdown(
                format: .online,
                preparation: Minutes(30)!,
                loginBuffer: Minutes(10)!,
                wakeBuffer: Minutes(10)!
            )
        }
        return MorningPlan(
            id: AlarmPlanID(rawValue: "plan:weather-test")!,
            commitmentID: EventID(rawValue: "cal:weather-test")!,
            eventStartsAt: latestActionAt.addingTimeInterval(50 * 60),
            hardDeadlineAt: latestActionAt.addingTimeInterval(40 * 60),
            latestActionAt: latestActionAt,
            wakeAt: wakeAt,
            timeZoneIdentifier: "Asia/Shanghai",
            breakdown: breakdown,
            reasonSummary: "测试计划",
            computedAt: now
        )
    }

    /// 以窗口中心为基准构造小时样本（默认 code = clear，即普通清晨）。
    static func sample(
        at date: Date,
        code: String = "clear",
        precipitationChance: Double? = nil,
        apparentTemperatureCelsius: Double? = nil,
        uvIndex: Int? = nil,
        windSpeedKilometersPerHour: Double? = nil
    ) -> HourWeatherSample {
        HourWeatherSample(
            startsAt: date,
            conditionCode: code,
            precipitationChance: precipitationChance,
            apparentTemperatureCelsius: apparentTemperatureCelsius,
            uvIndex: uvIndex,
            windSpeedKilometersPerHour: windSpeedKilometersPerHour
        )
    }

    static func snapshot(fetchedAt: Date = now, samples: [HourWeatherSample]) -> WeatherSnapshot {
        WeatherSnapshot(fetchedAt: fetchedAt, hourlySamples: samples)
    }
}
