// CoreDomain/AlarmLifecycle.swift
// 闹钟生命周期状态机（A0 冻结；与 PRD §11 文案映射见 Contracts/StateMachines.md）。
// 规则来源：PRD §11 主状态链 + AGENTS.md §3/§6 可靠性约束。
// 非法迁移返回 nil，调用方必须把 nil 视为缺陷或系统不一致（needsAttention），不得静默忽略。

import Foundation

/// 闹钟生命周期状态（PRD §11）。
public enum AlarmLifecycleState: String, Codable, Sendable, CaseIterable {
    case suggested          // 建议中：不是正式闹钟
    case confirmed          // 已确认：等待排程
    case scheduled          // 已排程：必须有可核对的系统引用 + 本地记录
    case ringing            // 响铃中：系统受控响铃界面
    case dismissed          // 已停止主闹钟
    case wakeCheckPending   // 待清醒确认：仅一次默认检查
    case awake              // 已确认清醒
    case backupRinging      // 备用提醒响铃中（Wake Check 超时）
    case escalated          // 已升级（重要日保障；MVP 本地语义）
    case completed          // 会话结束
    case cancelled          // 排程前取消 / 用户显式安全取消
    case needsAttention     // 系统失败 / 状态不一致：必须阻断并提供手动解决入口
}

/// 生命周期事件。事件只表达“发生了什么”，不携带系统框架类型。
public enum AlarmLifecycleEvent: Hashable, Sendable {
    case userConfirmed
    case systemScheduleSucceeded
    case systemTriggered
    case userDismissed
    /// Wake Check 启用时：dismissed -> wakeCheckPending。
    case wakeCheckStarted
    /// Wake Check 未启用时：dismissed 直接完成。
    case sessionCompletedWithoutCheck
    case awakeConfirmed
    case wakeCheckTimedOut
    case backupEscalated
    case sessionCompleted
    /// 排程前用户取消（PRD：任意排程前状态 -> Cancelled）。
    case userCancelledBeforeSchedule
    /// 已排程后用户显式取消，且系统闹钟已确认安全取消。
    case userCancelledScheduledWithSystemConfirmed
    /// 系统失败 / 本地与系统不一致：任意状态 -> needsAttention。
    case systemInconsistencyDetected
    /// needsAttention 经 reconcile 恢复后回到可信状态。
    case attentionResolved(reinstatedState: AlarmLifecycleState)
}

/// 纯函数状态机：相同输入得到相同结果（可重放、可测试）。
public enum AlarmLifecycleMachine {

    /// 排程前状态集合（PRD：任意排程前状态可 -> Cancelled）。
    public static let preScheduleStates: Set<AlarmLifecycleState> = [.suggested, .confirmed]

    /// 终态：不再接受任何迁移（attentionResolved 除外，由 needsAttention 单独处理）。
    public static let terminalStates: Set<AlarmLifecycleState> = [.completed, .cancelled]

    public static func transition(
        from state: AlarmLifecycleState,
        on event: AlarmLifecycleEvent
    ) -> AlarmLifecycleState? {
        // needsAttention 只能被显式 reconcile 解除。
        if state == .needsAttention {
            if case let .attentionResolved(reinstated) = event,
               !terminalStates.contains(reinstated),
               reinstated != .needsAttention {
                return reinstated
            }
            return nil
        }

        // 任意非终态都可进入 needsAttention（系统失败优先可见）。
        if event == .systemInconsistencyDetected, !terminalStates.contains(state) {
            return .needsAttention
        }

        // 排程前状态允许取消。
        if event == .userCancelledBeforeSchedule, preScheduleStates.contains(state) {
            return .cancelled
        }

        guard !terminalStates.contains(state) else { return nil }

        switch (state, event) {
        case (.suggested, .userConfirmed):
            return .confirmed
        case (.confirmed, .systemScheduleSucceeded):
            return .scheduled
        case (.scheduled, .systemTriggered):
            return .ringing
        case (.ringing, .userDismissed):
            return .dismissed
        case (.dismissed, .wakeCheckStarted):
            return .wakeCheckPending
        case (.dismissed, .sessionCompletedWithoutCheck):
            return .completed
        case (.wakeCheckPending, .awakeConfirmed):
            return .awake
        case (.wakeCheckPending, .wakeCheckTimedOut):
            return .backupRinging
        // B1 约束：BackupRinging 后仍允许用户确认清醒，状态机不得是单向死路。
        case (.backupRinging, .awakeConfirmed):
            return .awake
        case (.backupRinging, .backupEscalated):
            return .escalated
        case (.awake, .sessionCompleted):
            return .completed
        case (.escalated, .sessionCompleted):
            return .completed
        case (.scheduled, .userCancelledScheduledWithSystemConfirmed):
            return .cancelled
        default:
            return nil
        }
    }
}
