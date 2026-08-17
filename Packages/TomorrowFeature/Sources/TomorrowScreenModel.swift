// TomorrowFeature/TomorrowScreenModel.swift | Owner: 开发者 A（A4）
// “明天首页”展示层模型（纯 Swift，不依赖 SwiftUI）：
// - 3 秒内回答为什么起、几点起、最晚何时行动：只渲染一张主计划卡片；
// - 只消费 A6 的 PlanViewState，不复制推导逻辑；
// - WeatherAdvice 是可选字段：为 nil 时天气区整体隐藏，布局自然收缩；
// - 本次重要日保障是“本次计划值”，与设置页全局默认区分；远程伴侣
//   恒 notImplementedInMVP，展示文案只允许描述本地保障；
// - 展示层渲染规则见 Docs/Coordination/PLAN_TO_ALARM_HANDOFF.md。

import Foundation
import CoreDomain
import PlanningCore
import WeatherCore
import LifecycleCore

/// 主计划卡片：为什么起 / 几点起 / 最晚何时行动（同一时区解释）。
public struct TomorrowCard: Hashable, Sendable {
    public let plan: MorningPlan
    /// 天气建议；nil = 隐藏天气区（不可用/失败不显示，绝不影响闹钟）。
    public let weatherAdvice: WeatherAdvice?
    /// 本次计划的重要日保障值（非全局默认）。
    public var protectionEnabled: Bool

    public init(plan: MorningPlan, weatherAdvice: WeatherAdvice?, protectionEnabled: Bool) {
        self.plan = plan
        self.weatherAdvice = weatherAdvice
        self.protectionEnabled = protectionEnabled
    }
}

/// 首页状态矩阵（Prompt A4 Tests and previews 逐项对应）。
public enum TomorrowViewState: Hashable, Sendable {
    /// 尚未加载。
    case loading
    /// 新建议（未确认）：展示主计划卡片，可进入确认 Sheet。
    case suggested(TomorrowCard)
    /// 已确认且无变化。
    case confirmedUnchanged(TomorrowCard)
    /// 受控提前：必须先告知用户，用户同意后命令才交 AlarmPlanCommanding。
    case advanceProposed(command: PlanAdvanceChangeCommand, newPlan: TomorrowCard)
    /// 已确认计划出现需用户确认的变化（延后永不静默 / 换承诺 / 超界提前 / 时间已过）。
    case changeNeedsConfirmation(need: PlanChangeNeed, newPlan: MorningPlan?)
    /// 原承诺消失/失格：只提示处理，绝不删除闹钟。
    case cancelledNeedsAttention(EventID)
    /// 候选不确定：无合格候选 / 前两名接近 / 起床时间已过。
    case needsConfirmation(need: PlanConfirmationNeed, candidateCount: Int)
    /// 日历不可用（无权限 / 读取失败）：保留手动重要日入口。
    case unavailable(reason: PlanUnavailableReason, lastDisplayableCard: TomorrowCard?)
}

/// 首页展示模型。View 持有本 struct；动作通过 mutating 方法驱动。
public struct TomorrowScreenModel: Sendable {
    /// 设置页提供的全局默认值；用户本次修改后以卡片内值为准，
    /// 全局默认不得再覆盖本次选择（AGENTS.md §3）。
    private let defaultProtectionEnabled: Bool
    /// 用户是否已对本次计划做过明确选择。
    private var protectionTouchedByUser = false

    public init(defaultProtectionEnabled: Bool) {
        self.defaultProtectionEnabled = defaultProtectionEnabled
    }

    /// 本次计划的重要日保障当前值。
    public var protectionForThisPlan: Bool { defaultProtectionEnabled }

    /// 用户对本次计划的开关动作：一旦触碰，本次值优先于全局默认。
    public mutating func toggleProtection(current: Bool) -> Bool {
        protectionTouchedByUser = true
        return !current
    }

    public var userHasTouchedProtection: Bool { protectionTouchedByUser }

    /// 将 A6 刷新结论映射为首页状态（唯一入口；不在此处重算时间）。
    public func render(
        _ state: PlanViewState,
        initialLoading: Bool = false
    ) -> TomorrowViewState {
        if initialLoading && state.lastDisplayablePlan == nil {
            switch state.outcome {
            case .unavailable: break
            default: return .loading
            }
        }
        let advice = state.weather?.advice
        switch state.outcome {
        case .suggested(let plan, _):
            return .suggested(TomorrowCard(
                plan: plan,
                weatherAdvice: advice,
                protectionEnabled: defaultProtectionEnabled
            ))
        case .unchanged(let plan):
            return .confirmedUnchanged(TomorrowCard(
                plan: plan,
                weatherAdvice: advice,
                protectionEnabled: defaultProtectionEnabled
            ))
        case .advanceProposed(let command, let newPlan):
            return .advanceProposed(
                command: command,
                newPlan: TomorrowCard(
                    plan: newPlan,
                    weatherAdvice: advice,
                    protectionEnabled: defaultProtectionEnabled
                )
            )
        case .changeNeedsConfirmation(let need, let newPlan):
            return .changeNeedsConfirmation(need: need, newPlan: newPlan)
        case .cancelledNeedsAttention(let eventID):
            return .cancelledNeedsAttention(eventID)
        case .needsConfirmation(let need, let candidateIDs):
            return .needsConfirmation(need: need, candidateCount: candidateIDs.count)
        case .unavailable(let reason):
            let lastCard = state.lastDisplayablePlan.map {
                TomorrowCard(
                    plan: $0,
                    weatherAdvice: advice,
                    protectionEnabled: defaultProtectionEnabled
                )
            }
            return .unavailable(reason: reason, lastDisplayableCard: lastCard)
        }
    }
}

/// 重要日保障展示摘要（UI 文案来源；远程伴侣未实现时只显示本地保障）。
public enum ProtectionSummary {
    /// MVP 远程伴侣恒 notImplementedInMVP：不得显示“已通知联系人”。
    public static func localOnlyText(isEnabled: Bool, remoteCompanion: RemoteCompanionStatus) -> String {
        guard isEnabled else { return "重要日保障：已关闭" }
        switch remoteCompanion {
        case .notImplementedInMVP, .disabled, .unavailable:
            return "重要日保障：本地提醒已开启"
        }
    }
}

public enum TomorrowFeatureModuleInfo {
    public static let owner = "开发者 A"
    public static let status = "a4-presentation-layer"
}
