// CoreDomain/Protocols_Lifecycle.swift
// 明早计划刷新协调契约（A0 冻结；A6 实现 PlanRefreshCoordinator）。
// 刷新结果必须区分五种语义（AGENTS.md §5.7）；旧异步结果不得覆盖较新计划。

import Foundation

/// 刷新触发源（可靠基线：AGENTS.md §5.7）。
public enum PlanRefreshTrigger: String, Codable, Sendable, CaseIterable {
    case onboardingCompleted
    case appLaunch
    case foregroundReturn
    case userInitiated
    case calendarChanged
    case preferencesChanged
}

/// 刷新结果。
/// - suggested：首次生成建议；
/// - changed：与上一次展示的计划不同（含旧/新，供 UI 与 change policy 决策）；
/// - unchanged：无变化；
/// - needsConfirmation：候选接近 / 信息不足，询问一次，不静默猜测（A2）；
/// - unavailable：读取失败 / 无候选；保留最近可显示状态并标记 stale。
public enum PlanRefreshOutcome: Hashable, Sendable {
    case suggested(MorningPlan)
    case changed(previous: MorningPlan?, latest: MorningPlan)
    case unchanged(MorningPlan)
    case needsConfirmation(candidates: [Commitment], latest: MorningPlan?)
    case unavailable(previousDisplayable: MorningPlan?, isStale: Bool)
}

/// 刷新协调入口。Feature 与 App 生命周期只调用本入口，
/// 不得复制候选选择、变化策略或天气刷新逻辑（AGENTS.md §6）。
/// 协调器不得直接排程、更新或取消 AlarmKit 闹钟。
public protocol PlanRefreshCoordinating: Sendable {
    func refresh(trigger: PlanRefreshTrigger) async -> PlanRefreshOutcome
}
