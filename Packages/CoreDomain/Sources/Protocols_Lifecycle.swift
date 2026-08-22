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

/// 刷新结果（A0 冻结版，五态）。
/// - Warning: 已由 LifecycleCore.PlanRefreshOutcome（七态，A6 生产语义）取代，见 CR-001。
///   本类型无任何代码消费方，仅为冻结历史保留；新代码不得引用。
@available(*, deprecated, message: "由 LifecycleCore.PlanRefreshOutcome 与 PlanRefreshCoordinator.refresh(→PlanViewState) 取代，见 CR-001")
public enum PlanRefreshOutcome: Hashable, Sendable {
    case suggested(MorningPlan)
    case changed(previous: MorningPlan?, latest: MorningPlan)
    case unchanged(MorningPlan)
    case needsConfirmation(candidates: [Commitment], latest: MorningPlan?)
    case unavailable(previousDisplayable: MorningPlan?, isStale: Bool)
}

/// 刷新协调入口（A0 冻结版）。
/// - Warning: 实际入口为 LifecycleCore.PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState，
///   见 CR-001。本协议未被实现，仅为冻结历史保留；新代码不得引用。
@available(*, deprecated, message: "由 LifecycleCore.PlanRefreshCoordinator.refresh(→PlanViewState) 取代，见 CR-001")
public protocol PlanRefreshCoordinating: Sendable {
    func refresh(trigger: PlanRefreshTrigger) async -> PlanRefreshOutcome
}
