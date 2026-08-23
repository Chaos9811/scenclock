// Gate 5：WeatherKitProvider 与 Live client 之间的框架中性合同。

import CoreDomain
import Foundation
import TestSupport
@testable import WeatherCore
import XCTest

private actor StubWeatherKitClient: WeatherKitClient {
    enum Failure: Error, Sendable { case injected }
    enum FailureMode: Sendable {
        case none
        case app(AppError)
        case native
    }

    var records: [WeatherKitHourRecord] = []
    var failure: FailureMode = .none
    var requests: [(WeatherLocationPreference, Date, Date)] = []
    var authorizationRequestCount = 0

    func requestCurrentLocationAuthorization() async throws {
        authorizationRequestCount += 1
        try throwConfiguredFailureIfNeeded()
    }

    func hourlyRecords(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> [WeatherKitHourRecord] {
        requests.append((preference, start, end))
        try throwConfiguredFailureIfNeeded()
        return records
    }

    private func throwConfiguredFailureIfNeeded() throws {
        switch failure {
        case .none:
            break
        case .app(let error):
            throw error
        case .native:
            throw Failure.injected
        }
    }

    func configure(records: [WeatherKitHourRecord] = [], failure: FailureMode = .none) {
        self.records = records
        self.failure = failure
    }
}

final class WeatherKitProviderContractTests: XCTestCase {
    private let now = DomainFixtures.date(year: 2026, month: 8, day: 23, hour: 8, minute: 0)
    private var end: Date { now.addingTimeInterval(6 * 3600) }
    private let city = WeatherLocationPreference.fixedCity(
        .init(name: "上海", timeZoneIdentifier: "Asia/Shanghai")
    )

    func test_mapsSortsAndFiltersHourlyRecords_withInjectedClock() async throws {
        let client = StubWeatherKitClient()
        await client.configure(records: [
            record(at: now.addingTimeInterval(2 * 3600), code: "heavyRain", precipitation: 0.9),
            record(at: end, code: "clear"),
            record(at: now.addingTimeInterval(3600), code: "mostlyClear", uv: 7, wind: 42),
        ])
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))

        let snapshot = try await provider.hourlyForecast(for: city, from: now, to: end)
        XCTAssertEqual(snapshot.fetchedAt, now, "不得依赖 Date.now")
        XCTAssertEqual(snapshot.hourlySamples.map(\.startsAt), [
            now.addingTimeInterval(3600), now.addingTimeInterval(2 * 3600),
        ])
        XCTAssertEqual(snapshot.hourlySamples[0].conditionCode, WeatherConditionCode.mostlyClear)
        XCTAssertEqual(snapshot.hourlySamples[0].uvIndex, 7)
        XCTAssertEqual(snapshot.hourlySamples[0].windSpeedKilometersPerHour, 42)
        XCTAssertEqual(snapshot.hourlySamples[1].conditionCode, WeatherConditionCode.heavyRain)
        XCTAssertEqual(snapshot.hourlySamples[1].precipitationChance, 0.9)
    }

    func test_conditionVocabularyMapsSevereSnowAndUnknownSafely() {
        XCTAssertEqual(WeatherKitConditionMapper.map("thunderstorms"), WeatherConditionCode.thunderstorm)
        XCTAssertEqual(WeatherKitConditionMapper.map("blizzard"), WeatherConditionCode.heavySnow)
        XCTAssertEqual(WeatherKitConditionMapper.map("hurricane"), WeatherConditionCode.severeAlert)
        XCTAssertEqual(WeatherKitConditionMapper.map("brandNewCondition"), "weatherkit:brandNewCondition")
    }

    func test_locationDeniedAndWeatherUnavailableRemainNonAlarmErrors() async {
        for expected in [AppError.locationDenied, .weatherUnavailable] {
            let client = StubWeatherKitClient()
            await client.configure(failure: .app(expected))
            let provider = WeatherKitProvider(client: client, clock: FixedClock(now))
            do {
                _ = try await provider.hourlyForecast(for: .currentLocationOnDemand, from: now, to: end)
                XCTFail("失败必须抛出领域错误")
            } catch {
                XCTAssertEqual(error as? AppError, expected)
                XCTAssertEqual((error as? AppError)?.mustNotCancelScheduledAlarm, true)
            }
        }
    }

    func test_nativeErrorsMapToWeatherUnavailableWithoutOriginalText() async {
        let client = StubWeatherKitClient()
        await client.configure(failure: .native)
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))
        do {
            _ = try await provider.hourlyForecast(for: city, from: now, to: end)
            XCTFail("原生错误不得越过 Adapter")
        } catch {
            XCTAssertEqual(error as? AppError, .weatherUnavailable)
        }
    }

    func test_invalidWindowDoesNotCallWeatherKitClient() async {
        let client = StubWeatherKitClient()
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))
        do {
            _ = try await provider.hourlyForecast(for: city, from: end, to: now)
            XCTFail("非法时间窗必须失败")
        } catch {
            XCTAssertEqual(error as? AppError, .weatherUnavailable)
        }
        let requestCount = await client.requests.count
        XCTAssertEqual(requestCount, 0)
    }

    func test_currentLocationForecastNeverRequestsAuthorizationImplicitly() async throws {
        let client = StubWeatherKitClient()
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))
        _ = try await provider.hourlyForecast(for: .currentLocationOnDemand, from: now, to: end)
        let requests = await client.requests
        let authorizationRequestCount = await client.authorizationRequestCount
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].0, .currentLocationOnDemand)
        XCTAssertEqual(authorizationRequestCount, 0, "App 启动/普通刷新不得触发位置权限弹窗")
    }

    func test_explicitAuthorizationActionUsesDedicatedClientEntry() async throws {
        let client = StubWeatherKitClient()
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))

        try await provider.requestCurrentLocationAuthorization()

        let authorizationRequestCount = await client.authorizationRequestCount
        let weatherRequestCount = await client.requests.count
        XCTAssertEqual(authorizationRequestCount, 1)
        XCTAssertEqual(weatherRequestCount, 0, "权限动作不得顺带请求或持久化天气")
    }

    func test_explicitAuthorizationMapsNativeErrorWithoutOriginalText() async {
        let client = StubWeatherKitClient()
        await client.configure(failure: .native)
        let provider = WeatherKitProvider(client: client, clock: FixedClock(now))

        do {
            try await provider.requestCurrentLocationAuthorization()
            XCTFail("原生定位错误不得越过 Adapter")
        } catch {
            XCTAssertEqual(error as? AppError, .weatherUnavailable)
        }
    }

    private func record(
        at date: Date,
        code: String,
        precipitation: Double? = nil,
        uv: Int? = nil,
        wind: Double? = nil
    ) -> WeatherKitHourRecord {
        WeatherKitHourRecord(
            startsAt: date,
            rawConditionCode: code,
            precipitationChance: precipitation,
            apparentTemperatureCelsius: 18,
            uvIndex: uv,
            windSpeedKilometersPerHour: wind
        )
    }
}
