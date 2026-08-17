// Tests/WeatherCoreTests/WeatherAdviceEngineTests.swift
// A3 测试：优先级单动作、多信号只取一个、普通天气无动作、窗口规则、过期与文案校验。

import CoreDomain
import Foundation
import WeatherCore
import XCTest

final class WeatherAdviceEngineTests: XCTestCase {
    private let now = WeatherFixtures.now
    private let thresholds = WeatherThresholds()

    // MARK: - 优先级与单动作

    func test_safetyBeatsPrecipitationAndWind_returnsSingleThunderstormAction() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, code: WeatherConditionCode.thunderstorm,
                                   precipitationChance: 0.9, windSpeedKilometersPerHour: 70),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .safety)
        XCTAssertEqual(insight?.advice?.actionText, SevereWeatherCategory.thunderstorm.safetyActionText)
    }

    func test_precipitationBeatsUV_returnsSingleUmbrellaAction() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, precipitationChance: 0.6, uvIndex: 8),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .precipitation)
        XCTAssertEqual(insight?.advice?.actionText, "出门记得带伞")
    }

    func test_apparentTemperatureBeatsUVAndWind() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, apparentTemperatureCelsius: -3, uvIndex: 7,
                                   windSpeedKilometersPerHour: 45),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .apparentTemperature)
        XCTAssertEqual(insight?.advice?.actionText, "低温注意保暖")
    }

    func test_uvBeatsWind() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, uvIndex: 6, windSpeedKilometersPerHour: 45),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .uvIndex)
        XCTAssertEqual(insight?.advice?.actionText, "出门注意防晒")
    }

    func test_windOnlyIsLowestPriority() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, windSpeedKilometersPerHour: 45),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .wind)
        XCTAssertEqual(insight?.advice?.actionText, "出门注意防风")
    }

    func test_normalWeatherReturnsNoAdvice_neverSaysNormalOrNoUmbrellaNeeded() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center, precipitationChance: 0.1,
                                   apparentTemperatureCelsius: 18, uvIndex: 3,
                                   windSpeedKilometersPerHour: 8),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertNotNil(insight, "窗口内有样本时 insight 不应为 nil（场景仍需渲染）")
        XCTAssertNil(insight?.advice, "普通天气必须无动作")
    }

    func test_noBuiltinTextIsWeatherNormalOrNoUmbrella() {
        let allTexts = SevereWeatherCategory.allCases.map(\.safetyActionText)
            + ["出门记得带伞", "低温注意保暖", "出门注意防晒", "出门注意防风"]
        for text in allTexts {
            XCTAssertFalse(text.contains("天气正常"), "禁止输出“天气正常”类无效卡片：\(text)")
            XCTAssertFalse(text.contains("不用带伞"), "禁止输出“不用带伞”类无效卡片：\(text)")
        }
    }

    // MARK: - 严重天气安全映射（六类必须区分）

    func test_severeCategoriesEachHaveDistinctSafetyActions() {
        let texts = Set(SevereWeatherCategory.allCases.map(\.safetyActionText))
        XCTAssertEqual(texts.count, SevereWeatherCategory.allCases.count, "六类严重天气必须各有独立动作")
    }

    func test_severeMappingPerCategory() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt

        let cases: [(name: String, sample: HourWeatherSample, expected: SevereWeatherCategory)] = [
            ("snowIce", WeatherFixtures.sample(at: center, code: WeatherConditionCode.snow), .snowIce),
            ("heavyRain", WeatherFixtures.sample(at: center, code: WeatherConditionCode.heavyRain), .heavyRain),
            ("strongWind", WeatherFixtures.sample(at: center, windSpeedKilometersPerHour: 65), .strongWind),
            ("extremeHeat", WeatherFixtures.sample(at: center, apparentTemperatureCelsius: 38), .extremeHeat),
            ("thunderstorm", WeatherFixtures.sample(at: center, code: WeatherConditionCode.thunderstorm), .thunderstorm),
            ("unknownSevere", WeatherFixtures.sample(at: center, code: WeatherConditionCode.severeAlert), .unknownSevere),
        ]
        for testCase in cases {
            let snapshot = WeatherFixtures.snapshot(samples: [testCase.sample])
            let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
            XCTAssertEqual(insight?.advice?.kind, .safety, "\(testCase.name) 必须走 safety 级")
            XCTAssertEqual(insight?.advice?.actionText, testCase.expected.safetyActionText,
                           "\(testCase.name) 文案必须独立具体")
        }
    }

    func test_allSevereActionTextsAreTwoToEightHanCharacters() {
        for category in SevereWeatherCategory.allCases {
            XCTAssertTrue(WeatherAdviceEngine.isValidActionText(category.safetyActionText),
                          "\(category.rawValue) 文案越界：\(category.safetyActionText)")
        }
        for text in ["出门记得带伞", "低温注意保暖", "出门注意防晒", "出门注意防风"] {
            XCTAssertTrue(WeatherAdviceEngine.isValidActionText(text), "内置文案越界：\(text)")
        }
        // 长度/字符集校验：越界或非汉字文案拒绝；“天气正常”长度合法但由规则禁止输出（另测）。
        XCTAssertTrue(WeatherAdviceEngine.isValidActionText("天气正常"))
        XCTAssertTrue(WeatherAdviceEngine.isValidActionText("带伞"))
        XCTAssertFalse(WeatherAdviceEngine.isValidActionText("带"))
        XCTAssertFalse(WeatherAdviceEngine.isValidActionText("路面结冰请穿防滑鞋并携带雨具出行注意安全"))
        XCTAssertFalse(WeatherAdviceEngine.isValidActionText("wear boots"))
    }

    // MARK: - 窗口规则

    func test_inPersonWindow_ignoresRainThreeHoursAfterLatestAction() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center),
            WeatherFixtures.sample(at: center.addingTimeInterval(3 * 3600),
                                   code: WeatherConditionCode.rain, precipitationChance: 0.9),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertNotNil(insight)
        XCTAssertNil(insight?.advice, "±60 分钟外的降雨不得触发出门建议")
    }

    func test_inPersonWindow_includesEdgeSamplesAtPlusSixtyMinutes() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let center = plan.latestActionAt
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: center.addingTimeInterval(3600),
                                   code: WeatherConditionCode.rain, precipitationChance: 0.9),
        ])
        let insight = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insight?.advice?.kind, .precipitation, "窗口边界样本应纳入")
    }

    func test_onlineWindow_centersOnWakeAt_andIsNinetyMinutes() {
        let plan = WeatherFixtures.makeOnlinePlan()
        let wakeAt = plan.wakeAt
        // wakeAt + 80min（线上窗口 ±90 分钟内）的暴雨 → 命中。
        let inside = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: wakeAt.addingTimeInterval(80 * 60),
                                   code: WeatherConditionCode.heavyRain),
        ])
        let insideInsight = WeatherAdviceEngine.insight(snapshot: inside, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(insideInsight?.advice?.kind, .safety, "线上窗口内严重天气必须提示")

        // wakeAt + 100min（超出 ±90 分钟）→ 窗口内无样本 → nil。
        let outside = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: wakeAt.addingTimeInterval(100 * 60),
                                   code: WeatherConditionCode.heavyRain),
        ])
        let outsideInsight = WeatherAdviceEngine.insight(snapshot: outside, plan: plan, now: now, thresholds: thresholds)
        XCTAssertNil(outsideInsight, "窗口外样本不得产生解读")
    }

    func test_adviceWindow_centersDifferByFormat() {
        let inPerson = WeatherFixtures.makeInPersonPlan()
        let online = WeatherFixtures.makeOnlinePlan(wakeAt: inPerson.wakeAt)
        let inPersonWindow = WeatherAdviceEngine.adviceWindow(format: .inPerson, plan: inPerson)
        let onlineWindow = WeatherAdviceEngine.adviceWindow(format: .online, plan: online)
        XCTAssertEqual(inPersonWindow.center, inPerson.latestActionAt)
        XCTAssertEqual(onlineWindow.center, online.wakeAt)
        XCTAssertEqual(inPersonWindow.radius, 3600)
        XCTAssertEqual(onlineWindow.radius, 5400)
    }

    // MARK: - 过期与空数据（不影响 AlarmPlan 的静默降级输入）

    func test_expiredSnapshotReturnsNilInsight() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let stale = WeatherFixtures.snapshot(
            fetchedAt: now.addingTimeInterval(-(thresholds.cacheMaxAge + 60)),
            samples: [WeatherFixtures.sample(at: plan.latestActionAt, code: WeatherConditionCode.thunderstorm)]
        )
        XCTAssertNil(WeatherAdviceEngine.insight(snapshot: stale, plan: plan, now: now, thresholds: thresholds),
                     "过期快照必须映射为 unavailable")
    }

    func test_snapshotExactlyAtMaxAgeStillValid() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let borderline = WeatherFixtures.snapshot(
            fetchedAt: now.addingTimeInterval(-thresholds.cacheMaxAge),
            samples: [WeatherFixtures.sample(at: plan.latestActionAt)]
        )
        XCTAssertNotNil(WeatherAdviceEngine.insight(snapshot: borderline, plan: plan, now: now, thresholds: thresholds))
    }

    func test_emptySnapshotReturnsNilInsight() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let empty = WeatherFixtures.snapshot(samples: [])
        XCTAssertNil(WeatherAdviceEngine.insight(snapshot: empty, plan: plan, now: now, thresholds: thresholds))
    }

    func test_engineNeverMutatesPlanTimes() {
        let plan = WeatherFixtures.makeInPersonPlan()
        let snapshot = WeatherFixtures.snapshot(samples: [
            WeatherFixtures.sample(at: plan.latestActionAt, code: WeatherConditionCode.thunderstorm),
        ])
        _ = WeatherAdviceEngine.insight(snapshot: snapshot, plan: plan, now: now, thresholds: thresholds)
        XCTAssertEqual(plan.wakeAt, WeatherFixtures.makeInPersonPlan().wakeAt, "引擎不得修改计划时间")
        XCTAssertEqual(plan.latestActionAt, WeatherFixtures.makeInPersonPlan().latestActionAt)
    }
}
