import CoreDomain
import Foundation

public enum ApplicationLifecycleEvent: Hashable, Sendable {
    case launch
    case foregroundReturn
}

public struct ApplicationLifecycleActions: Sendable {
    public let refreshPlan: @Sendable (PlanRefreshTrigger) async -> Void
    public let reconcileAlarms: @Sendable () async throws -> Void

    public init(
        refreshPlan: @escaping @Sendable (PlanRefreshTrigger) async -> Void,
        reconcileAlarms: @escaping @Sendable () async throws -> Void
    ) {
        self.refreshPlan = refreshPlan
        self.reconcileAlarms = reconcileAlarms
    }
}

public struct ApplicationLifecycleReport: Hashable, Sendable {
    public let planRefreshRan: Bool
    public let alarmReconcileSucceeded: Bool
}

/// App 层只触发生命周期动作；不复制计划算法或闹钟状态机。
public actor ApplicationLifecycleCoordinator {
    private let actions: ApplicationLifecycleActions
    public init(actions: ApplicationLifecycleActions) { self.actions = actions }

    public func handle(_ event: ApplicationLifecycleEvent) async -> ApplicationLifecycleReport {
        // App 启动/回前台先核对系统闹钟事实。即使 reconcile 失败，计划刷新仍执行，
        // 但调用方可用 report 阻止确认链路在 needsAttention 前盲目排程。
        let reconcileSucceeded: Bool
        do {
            try await actions.reconcileAlarms()
            reconcileSucceeded = true
        } catch {
            reconcileSucceeded = false
        }

        let trigger: PlanRefreshTrigger = event == .launch ? .appLaunch : .foregroundReturn
        await actions.refreshPlan(trigger)
        return ApplicationLifecycleReport(
            planRefreshRan: true,
            alarmReconcileSucceeded: reconcileSucceeded
        )
    }
}
