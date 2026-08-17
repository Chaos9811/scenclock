// Tests/WeatherCoreTests/WeatherSceneTests.swift
// A3 测试：场景描述符映射——B 的 MotionScenes 只凭 WeatherSceneDescriptor 渲染。

import CoreDomain
import Foundation
import WeatherCore
import XCTest

final class WeatherSceneTests: XCTestCase {
    private let now = WeatherFixtures.now
    private let plan = WeatherFixtures.makeInPersonPlan()
    private var center: Date { plan.latestActionAt }

    private func scene(for samples: [HourWeatherSample]) -> WeatherSceneDescriptor? {
        WeatherAdviceEngine.insight(
            snapshot: WeatherFixtures.snapshot(samples: samples),
            plan: plan,
            now: now
        )?.scene
    }

    func test_thunderstormMapsToSevere() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.thunderstorm)]), .severe)
    }

    func test_severeAlertMapsToSevere() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.severeAlert)]), .severe)
    }

    func test_snowAndIceMapToSnowIce() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.snow)]), .snowIce)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.ice)]), .snowIce)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.heavySnow)]), .snowIce)
    }

    func test_rainCodesMapToRain() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.rain)]), .rain)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.drizzle)]), .rain)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.heavyRain)]), .rain)
    }

    func test_strongAndModerateWindMapToWindy() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, windSpeedKilometersPerHour: 65)]), .windy)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, windSpeedKilometersPerHour: 42)]), .windy)
    }

    func test_coldFogVersusCloudyFog() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.fog,
                                                          apparentTemperatureCelsius: 2)]), .coldFog)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.fog,
                                                          apparentTemperatureCelsius: 15)]), .cloudy)
    }

    func test_clearHighUVMapsToClearUV() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.clear, uvIndex: 7)]), .clearUV)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.mostlyClear, uvIndex: 6)]), .clearUV)
    }

    func test_extremeHeatMapsToClearUVScene() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, apparentTemperatureCelsius: 39)]), .clearUV)
    }

    func test_cloudyCodesMapToCloudy() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.cloudy)]), .cloudy)
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, code: WeatherConditionCode.partlyCloudy)]), .cloudy)
    }

    func test_calmClearMorningDefaultsToNeutralDawn() {
        XCTAssertEqual(scene(for: [WeatherFixtures.sample(at: center, apparentTemperatureCelsius: 16,
                                                          uvIndex: 2, windSpeedKilometersPerHour: 5)]), .neutralDawn)
    }

    func test_allDescriptorCasesAreReachable() {
        // 描述符全集必须都有确定性来源，避免 MotionScenes 出现不可达分支。
        let reachable: Set<WeatherSceneDescriptor> = [
            .severe, .snowIce, .rain, .windy, .coldFog, .cloudy, .clearUV, .neutralDawn,
        ]
        XCTAssertEqual(reachable, Set(WeatherSceneDescriptor.allCases))
    }
}
