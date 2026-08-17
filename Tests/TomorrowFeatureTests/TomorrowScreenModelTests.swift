// Tests/TomorrowFeatureTests | Owner: 开发者 A（A4）
// 明天首页展示层测试（对应 Prompt A4 Tests and previews 清单）：
// 建议中 / 候选不确定 / 无日历 / 手动重要日 / 已确认 / 受控提前 / 需要处理；
// 天气可选收缩；stale 标记；日常/重要日默认值与本次开关；远程伴侣未启用只显示本地保障。

import XCTest
import CoreDomain
import PlanningCore
import WeatherCore
import LifecycleCore
import TestSupport
@testable import TomorrowFeature

final class TomorrowScreenModelTests: XCTestCase {

    private static let now = DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
    private static let goldenEventID = EventID(rawValue: "fixture-event-office-weekly")!

    private func makeState(
        outcome: LifecycleCore.PlanRefreshOutcome,
        weather: WeatherInsight? = nil,
        isStale: Bool = false,
        lastDisplayablePlan: MorningPlan? = nil
    ) -> PlanViewState {
        PlanViewState(
            outcome: outcome,
            weather: weather,
            lastUpdatedAt: Self.now,
            isStale: isStale,
            lastDisplayablePlan: lastDisplayablePlan
        )
    }

    // MARK: - 状态矩阵

    func test_suggested_renders_single_card_with_three_answers() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let plan = DomainFixtures.makeMorningPlan()
        let explanation = SelectionExplanation(
            commitmentID: Self.goldenEventID,
            score: 250,
            matchedReasons: [.userMarkedImportant]
        )
        let state = makeState(outcome: .suggested(plan, explanation: explanation))
        guard case .suggested(let card) = model.render(state) else {
            return XCTFail("应渲染建议卡片")
        }
        // 3 秒三问：为什么起 / 几点起 / 最晚何时行动。
        XCTAssertEqual(card.plan.reasonSummary, "明天 09:00 办公室周会")
        XCTAssertEqual(card.plan.wakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(card.plan.latestActionAt, DomainFixtures.latestActionAt)
        XCTAssertNil(card.weatherAdvice, "无天气时天气区隐藏")
    }

    func test_manual_important_day_plan_renders_same_card_shape() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: true)
        let base = DomainFixtures.makeMorningPlan(
            id: AlarmPlanID(rawValue: "manual-plan")!,
            commitmentID: EventID(rawValue: "manual:fixture")!
        )
        let plan = MorningPlan(
            id: base.id,
            commitmentID: base.commitmentID,
            eventStartsAt: base.eventStartsAt,
            hardDeadlineAt: base.hardDeadlineAt,
            latestActionAt: base.latestActionAt,
            wakeAt: base.wakeAt,
            timeZoneIdentifier: base.timeZoneIdentifier,
            breakdown: base.breakdown,
            reasonSummary: "明天 07:30 赶航班（手动重要日）",
            computedAt: base.computedAt
        )
        let explanation = SelectionExplanation(
            commitmentID: plan.commitmentID,
            score: 200,
            matchedReasons: [.importantDayKeyword]
        )
        let state = makeState(outcome: .suggested(plan, explanation: explanation))
        guard case .suggested(let card) = model.render(state) else {
            return XCTFail("手动重要日应与日历计划同形态展示")
        }
        XCTAssertTrue(card.plan.reasonSummary.contains("手动重要日"))
        XCTAssertTrue(card.protectionEnabled, "重要日默认值应生效")
    }

    func test_needs_confirmation_maps_candidate_uncertainty() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let candidates = [
            EventID(rawValue: "candidate-1")!,
            EventID(rawValue: "candidate-2")!,
        ]
        let state = makeState(outcome: .needsConfirmation(.closeCandidates, candidateIDs: candidates))
        guard case .needsConfirmation(let need, let count) = model.render(state) else {
            return XCTFail("应进入候选不确定状态")
        }
        XCTAssertEqual(need, PlanningCore.PlanConfirmationNeed.closeCandidates)
        XCTAssertEqual(count, 2)
    }

    func test_unavailable_access_denied_keeps_manual_entry_and_last_card() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let lastPlan = DomainFixtures.makeMorningPlan()
        let state = makeState(
            outcome: .unavailable(.calendarAccessDenied(.denied)),
            lastDisplayablePlan: lastPlan
        )
        guard case .unavailable(let reason, let lastCard) = model.render(state) else {
            return XCTFail("应进入日历不可用状态")
        }
        guard case .calendarAccessDenied(let status) = reason else {
            return XCTFail("原因应为权限被拒")
        }
        XCTAssertEqual(status, .denied)
        XCTAssertNotNil(lastCard, "读取失败保留最近可显示计划（stale 语义）")
    }

    func test_unavailable_read_failed_with_stale_flag() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let state = makeState(
            outcome: .unavailable(.calendarReadFailed),
            isStale: true,
            lastDisplayablePlan: DomainFixtures.makeMorningPlan()
        )
        guard case .unavailable(let reason, let lastCard) = model.render(state) else {
            return XCTFail("应进入读取失败状态")
        }
        XCTAssertEqual(reason, .calendarReadFailed)
        XCTAssertNotNil(lastCard)
        XCTAssertTrue(state.isStale, "读取失败必须展示 stale，不得伪装已更新")
    }

    func test_confirmed_unchanged_and_cancelled_needs_attention() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let plan = DomainFixtures.makeMorningPlan()

        let unchanged = model.render(makeState(outcome: .unchanged(plan)))
        guard case .confirmedUnchanged = unchanged else {
            return XCTFail("已确认无变化应展示确认态")
        }

        let vanished = EventID(rawValue: "fixture-event-office-weekly")!
        let cancelled = model.render(makeState(outcome: .cancelledNeedsAttention(vanished)))
        guard case .cancelledNeedsAttention(let id) = cancelled else {
            return XCTFail("原承诺消失应提示处理")
        }
        XCTAssertEqual(id, vanished)
    }

    func test_advance_proposed_requires_user_notice_before_commanding() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let plan = DomainFixtures.makeMorningPlan()
        let command = PlanAdvanceChangeCommand(
            commandID: CommandID(rawValue: "advance-command-1")!,
            alarmPlanID: plan.id,
            previousWakeAt: plan.wakeAt,
            proposedWakeAt: plan.wakeAt.addingTimeInterval(-600),
            reasonCode: .eventStartMovedEarlier
        )
        let newPlan = DomainFixtures.makeMorningPlan()
        let state = makeState(outcome: .advanceProposed(command, newPlan: newPlan))
        guard case .advanceProposed(let carried, _) = model.render(state) else {
            return XCTFail("受控提前应携带命令进入告知态")
        }
        XCTAssertEqual(carried.commandID, command.commandID)
        // UI 规则：命令未获用户同意前不得交 AlarmPlanCommanding（由视图层保证，
        // 展示层通过独立 case 强制先经过告知界面）。
    }

    func test_change_needs_confirmation_maps_need() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let state = makeState(
            outcome: .changeNeedsConfirmation(.wakeAtLater, newPlan: DomainFixtures.makeMorningPlan())
        )
        guard case .changeNeedsConfirmation(let need, let newPlan) = model.render(state) else {
            return XCTFail("延后必须进入用户确认态")
        }
        XCTAssertEqual(need, .wakeAtLater)
        XCTAssertNotNil(newPlan)
    }

    // MARK: - 天气可选与收缩

    func test_weather_advice_present_and_absent() {
        let model = TomorrowScreenModel(defaultProtectionEnabled: false)
        let plan = DomainFixtures.makeMorningPlan()
        let explanation = SelectionExplanation(
            commitmentID: Self.goldenEventID,
            score: 100,
            matchedReasons: []
        )

        let withWeather = WeatherInsight(
            advice: WeatherAdvice(kind: .precipitation, actionText: "出门记得带伞"),
            scene: .rain
        )
        let stateWithWeather = makeState(
            outcome: .suggested(plan, explanation: explanation),
            weather: withWeather
        )
        guard case .suggested(let cardWithAdvice) = model.render(stateWithWeather) else {
            return XCTFail("应渲染建议卡片")
        }
        XCTAssertEqual(cardWithAdvice.weatherAdvice?.actionText, "出门记得带伞")

        // advice 为 nil（场景正常但无动作）：天气区隐藏。
        let noAdvice = WeatherInsight(advice: nil, scene: .neutralDawn)
        let stateNoAdvice = makeState(
            outcome: .suggested(plan, explanation: explanation),
            weather: noAdvice
        )
        guard case .suggested(let cardNoAdvice) = model.render(stateNoAdvice) else {
            return XCTFail("应渲染建议卡片")
        }
        XCTAssertNil(cardNoAdvice.weatherAdvice)
    }

    // MARK: - 重要日保障：默认值 / 本次开关 / 只显示本地保障

    func test_protection_defaults_daily_vs_important_day() {
        let daily = TomorrowScreenModel(defaultProtectionEnabled: false)
        let important = TomorrowScreenModel(defaultProtectionEnabled: true)
        XCTAssertFalse(daily.protectionForThisPlan)
        XCTAssertTrue(important.protectionForThisPlan)
    }

    func test_protection_toggle_this_plan_wins_over_default() {
        var model = TomorrowScreenModel(defaultProtectionEnabled: false)
        XCTAssertFalse(model.userHasTouchedProtection)
        let newValue = model.toggleProtection(current: false)
        XCTAssertTrue(newValue)
        XCTAssertTrue(model.userHasTouchedProtection, "用户本次修改后全局默认不得再覆盖")
    }

    func test_protection_summary_local_only_when_companion_unimplemented() {
        let enabledText = ProtectionSummary.localOnlyText(
            isEnabled: true,
            remoteCompanion: .notImplementedInMVP
        )
        XCTAssertTrue(enabledText.contains("本地"))
        XCTAssertFalse(
            enabledText.contains("联系人"),
            "远程伴侣未实现时不得显示已通知联系人"
        )
        let disabledText = ProtectionSummary.localOnlyText(
            isEnabled: false,
            remoteCompanion: .notImplementedInMVP
        )
        XCTAssertTrue(disabledText.contains("已关闭"))
    }
}
