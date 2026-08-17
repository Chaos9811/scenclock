// Tests/WeatherCoreTests/WeatherCacheAndProviderTests.swift
// A3 测试：最小缓存（过期/键不匹配→miss）、FakeWeatherProvider
//（固定城市/定位拒绝降级）、失败不得影响已排程闹钟。

import CoreDomain
import Foundation
import TestSupport
import WeatherCore
import XCTest

final class WeatherCacheTests: XCTestCase {
    private let now = WeatherFixtures.now
    private let beijing = WeatherLocationPreference.fixedCity(
        .init(name: "北京", timeZoneIdentifier: "Asia/Shanghai")
    )
    private let shanghai = WeatherLocationPreference.fixedCity(
        .init(name: "上海", timeZoneIdentifier: "Asia/Shanghai")
    )

    func test_freshSnapshotHits() async {
        let cache = WeatherCache(maxAge: 3600)
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        await cache.store(snapshot, for: beijing)
        let hit = await cache.snapshot(for: beijing, now: now.addingTimeInterval(3599))
        XCTAssertEqual(hit, snapshot)
    }

    func test_expiredSnapshotMisses() async {
        let cache = WeatherCache(maxAge: 3600)
        let snapshot = WeatherFixtures.snapshot(fetchedAt: now.addingTimeInterval(-3601), samples: [WeatherFixtures.sample(at: now)])
        await cache.store(snapshot, for: beijing)
        let hit = await cache.snapshot(for: beijing, now: now)
        XCTAssertNil(hit, "过期快照必须 miss，由调用方映射 unavailable")
    }

    func test_keyMismatchMisses() async {
        let cache = WeatherCache(maxAge: 3600)
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        await cache.store(snapshot, for: beijing)
        let hit = await cache.snapshot(for: shanghai, now: now)
        XCTAssertNil(hit, "城市切换后旧缓存不得复用")
    }

    func test_currentLocationUsesDistinctKeyWithoutCoordinates() async {
        let cache = WeatherCache(maxAge: 3600)
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        await cache.store(snapshot, for: .currentLocationOnDemand)
        let hit = await cache.snapshot(for: .currentLocationOnDemand, now: now)
        XCTAssertEqual(hit, snapshot)
        let missForCity = await cache.snapshot(for: beijing, now: now)
        XCTAssertNil(missForCity)
        let key = WeatherCache.cacheKey(for: .currentLocationOnDemand)
        XCTAssertFalse(key.contains(","), "缓存键不得包含坐标")
    }

    func test_clearEmptiesCache() async {
        let cache = WeatherCache(maxAge: 3600)
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        await cache.store(snapshot, for: beijing)
        await cache.clear()
        let cleared = await cache.snapshot(for: beijing, now: now)
        XCTAssertNil(cleared)
    }
}

final class FakeWeatherProviderTests: XCTestCase {
    private let now = WeatherFixtures.now
    private let beijing = WeatherLocationPreference.fixedCity(
        .init(name: "北京", timeZoneIdentifier: "Asia/Shanghai")
    )

    func test_fixedCitySuccessReturnsSnapshotAndLogsWindow() async throws {
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        let provider = FakeWeatherProvider(mode: .success(snapshot))
        let result = try await provider.hourlyForecast(
            for: beijing,
            from: now,
            to: now.addingTimeInterval(6 * 3600)
        )
        XCTAssertEqual(result, snapshot)
        let log = await provider.requestLog
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log.first?.preference, beijing)
        XCTAssertEqual(log.first?.start, now)
    }

    func test_currentLocationDeniedThrowsLocationDenied() async {
        let provider = FakeWeatherProvider(locationAuthorized: false)
        do {
            _ = try await provider.hourlyForecast(
                for: .currentLocationOnDemand,
                from: now,
                to: now.addingTimeInterval(6 * 3600)
            )
            XCTFail("定位拒绝必须抛错")
        } catch {
            let appError = error as? AppError
            XCTAssertEqual(appError, .locationDenied)
            XCTAssertEqual(appError?.mustNotCancelScheduledAlarm, true,
                           "定位拒绝不得影响已排程闹钟")
        }
    }

    func test_fixedCityPathUnaffectedByLocationDenial() async throws {
        let snapshot = WeatherFixtures.snapshot(samples: [WeatherFixtures.sample(at: now)])
        let provider = FakeWeatherProvider(mode: .success(snapshot), locationAuthorized: false)
        let result = try await provider.hourlyForecast(for: beijing, from: now, to: now.addingTimeInterval(3600))
        XCTAssertEqual(result, snapshot, "固定城市是默认路径，不依赖定位授权")
    }

    func test_networkFailureThrowsWeatherUnavailableAndNeverCancelsAlarm() async {
        let provider = FakeWeatherProvider(mode: .failure(.weatherUnavailable))
        do {
            _ = try await provider.hourlyForecast(for: beijing, from: now, to: now.addingTimeInterval(3600))
            XCTFail("失败必须抛错")
        } catch {
            let appError = error as? AppError
            XCTAssertEqual(appError, .weatherUnavailable)
            XCTAssertEqual(appError?.mustNotCancelScheduledAlarm, true,
                           "天气失败不得取消已排程闹钟（主链路隔离）")
        }
    }

    func test_attributionRequirementForSettingsContract() {
        let attribution = WeatherAttributionRequirement.appleWeather
        XCTAssertTrue(attribution.mustShowAttribution)
        XCTAssertEqual(attribution.serviceName, "Apple Weather")
        XCTAssertFalse(attribution.mayAppearInAnalytics, "归因信息不得进入 Analytics")
    }
}
